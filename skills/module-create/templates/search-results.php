<?php

declare(strict_types=1);

namespace {Vendor}\{ModuleName}\Model;

use Magento\Framework\Api\SearchResults;
use {Vendor}\{ModuleName}\Api\Data\{EntityName}SearchResultsInterface;

/**
 * {EntityName} search results.
 *
 * The framework SearchResults does not implement {EntityName}SearchResultsInterface, so a preference
 * that points straight at it makes {EntityName}Repository::getList() fail with a TypeError. The two
 * overrides add the return types the interface declares.
 */
class {EntityName}SearchResults extends SearchResults implements {EntityName}SearchResultsInterface
{
    /**
     * @inheritDoc
     */
    public function getItems(): array
    {
        return parent::getItems();
    }

    /**
     * @inheritDoc
     */
    public function setItems(array $items): static
    {
        return parent::setItems($items);
    }
}
