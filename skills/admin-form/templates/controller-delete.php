<?php
/**
 * "Delete" admin controller for {Vendor}\{Module} entity {Entity}.
 * Target: {Vendor}/{Module}/Controller/Adminhtml/{Entity}/Delete.php
 *
 * POST only, with a form key: a GET request must not change data. The edit form's DeleteButton and
 * the grid's row action both send it. The id arrives in the URL. Verify the repository method name
 * matches the actual interface (deleteById vs delete).
 */
declare(strict_types=1);

namespace {Vendor}\{Module}\Controller\Adminhtml\{Entity};

use Magento\Backend\App\Action;
use Magento\Framework\App\Action\HttpPostActionInterface;
use Magento\Framework\Data\Form\FormKey\Validator as FormKeyValidator;
use Magento\Framework\Exception\NoSuchEntityException;
use {Vendor}\{Module}\Api\{Entity}RepositoryInterface;

class Delete extends Action implements HttpPostActionInterface
{
    public const ADMIN_RESOURCE = '{Vendor}_{Module}::{entity}';

    /**
     * @var {Entity}RepositoryInterface
     */
    private ${entity}Repository;

    /**
     * @var FormKeyValidator
     */
    private $formKeyValidator;

    /**
     * @param Action\Context $context
     * @param {Entity}RepositoryInterface ${entity}Repository
     * @param FormKeyValidator $formKeyValidator
     */
    public function __construct(
        Action\Context $context,
        {Entity}RepositoryInterface ${entity}Repository,
        FormKeyValidator $formKeyValidator
    ) {
        parent::__construct($context);
        $this->{entity}Repository = ${entity}Repository;
        $this->formKeyValidator = $formKeyValidator;
    }

    /**
     * Delete the requested entity.
     *
     * @return \Magento\Backend\Model\View\Result\Redirect
     */
    public function execute()
    {
        /** @var \Magento\Backend\Model\View\Result\Redirect $resultRedirect */
        $resultRedirect = $this->resultRedirectFactory->create();

        if (!$this->formKeyValidator->validate($this->getRequest())) {
            $this->messageManager->addErrorMessage(__('Invalid form key. Please try again.'));
            return $resultRedirect->setPath('*/*/');
        }

        $id = (int) $this->getRequest()->getParam('{entity}_id');

        if (!$id) {
            $this->messageManager->addErrorMessage(__('We can\'t find a {Entity} to delete.'));
            return $resultRedirect->setPath('*/*/');
        }

        try {
            $this->{entity}Repository->deleteById($id);
            $this->messageManager->addSuccessMessage(__('You deleted the {Entity}.'));
        } catch (NoSuchEntityException $e) {
            $this->messageManager->addErrorMessage(__('This {Entity} no longer exists.'));
        } catch (\Exception $e) {
            $this->messageManager->addExceptionMessage($e, __('Something went wrong while deleting the {Entity}.'));
            return $resultRedirect->setPath('*/*/edit', ['{entity}_id' => $id]);
        }

        return $resultRedirect->setPath('*/*/');
    }
}
