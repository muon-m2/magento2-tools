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
use Magento\Backend\App\Action\Context;
use Magento\Framework\App\Action\HttpPostActionInterface;
use Magento\Framework\Controller\Result\Redirect;
use Magento\Framework\Data\Form\FormKey\Validator as FormKeyValidator;
use Magento\Framework\Exception\NoSuchEntityException;
use {Vendor}\{Module}\Api\{Entity}RepositoryInterface;

/**
 * Admin {Entity} delete controller.
 */
class Delete extends Action implements HttpPostActionInterface
{
    public const ADMIN_RESOURCE = '{Vendor}_{Module}::{entity}';

    /**
     * @param \Magento\Backend\App\Action\Context $context
     * @param \Magento\Framework\Data\Form\FormKey\Validator $formKeyValidator
     * @param \{Vendor}\{Module}\Api\{Entity}RepositoryInterface $repository
     */
    public function __construct(
        Context $context,
        private readonly FormKeyValidator $formKeyValidator,
        private readonly {Entity}RepositoryInterface $repository,
    ) {
        parent::__construct($context);
    }

    /**
     * Delete the requested entity.
     *
     * @return \Magento\Framework\Controller\Result\Redirect
     */
    public function execute(): Redirect
    {
        $redirect = $this->resultRedirectFactory->create();

        if (!$this->formKeyValidator->validate($this->getRequest())) {
            $this->messageManager->addErrorMessage(__('Invalid form key. Please try again.'));
            return $redirect->setPath('*/*/');
        }

        $id = (int) $this->getRequest()->getParam('{entity}_id');

        if (!$id) {
            $this->messageManager->addErrorMessage(__('We can\'t find a {Entity} to delete.'));
            return $redirect->setPath('*/*/');
        }

        try {
            $this->repository->deleteById($id);
            $this->messageManager->addSuccessMessage(__('You deleted the {Entity}.'));
        } catch (NoSuchEntityException $e) {
            $this->messageManager->addErrorMessage(__('This {Entity} no longer exists.'));
        } catch (\Exception $e) {
            $this->messageManager->addExceptionMessage($e, __('Something went wrong while deleting the {Entity}.'));
            return $redirect->setPath('*/*/edit', ['{entity}_id' => $id]);
        }

        return $redirect->setPath('*/*/');
    }
}
